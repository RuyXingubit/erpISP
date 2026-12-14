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

import java.time.Duration;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = "erp.security.setup-token=event-lifecycle-token-2026")
@AutoConfigureMockMvc
@Testcontainers
class EventDrivenLifecycleIntegrationTest {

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
    void firstConnectionActivationSupportDiscountWorkflowAndRetentionCancellation() throws Exception {
        // 1. Setup inicial
        MvcResult setupRes = mockMvc.perform(post("/api/auth/setup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "setupToken": "event-lifecycle-token-2026",
                                  "providerName": "ISP Eventos",
                                  "fullName": "Admin ISP",
                                  "email": "admin@eventos.net",
                                  "password": "Admin@Password2026!"
                                }
                                """))
                .andExpect(status().isCreated())
                .andReturn();
        String adminToken = objectMapper.readTree(setupRes.getResponse().getContentAsString())
                .get("accessToken").asText();

        // 2. Criar operadores por setor (ATENDIMENTO, TECNICO, FINANCEIRO, RETENCAO)
        createOperator(adminToken, "atendente@eventos.net", "Atendente", "SUPORTE", List.of("ATENDIMENTO"));
        createOperator(adminToken, "tecnico@eventos.net", "Analista Tecnico", "SUPORTE", List.of("TECNICO"));
        createOperator(adminToken, "financeiro@eventos.net", "Analista Financeiro", "FINANCEIRO", List.of("FINANCEIRO"));
        createOperator(adminToken, "retencao@eventos.net", "Especialista Retencao", "SUPORTE", List.of("RETENCAO"));

        String atendenteToken = login("atendente@eventos.net", "Operador@123");
        String tecnicoToken = login("tecnico@eventos.net", "Operador@123");
        String financeiroToken = login("financeiro@eventos.net", "Operador@123");
        String retencaoToken = login("retencao@eventos.net", "Operador@123");

        // 3. Cliente e Plano
        MvcResult custRes = mockMvc.perform(post("/api/customers")
                        .header("Authorization", "Bearer " + atendenteToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "personType": "PF",
                                  "document": "987.654.321-00",
                                  "name": "Maria Conectada",
                                  "phone": "11988887777",
                                  "initialAddress": {
                                    "label": "Casa",
                                    "street": "Av Brasil",
                                    "number": "100",
                                    "neighborhood": "Centro",
                                    "city": "Campinas",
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
                                  "code": "FIBRA_500M",
                                  "name": "Fibra 500 Mega",
                                  "downloadKbps": 512000,
                                  "uploadKbps": 512000,
                                  "monthlyPrice": 100.00
                                }
                                """))
                .andExpect(status().isCreated())
                .andReturn();
        String planId = objectMapper.readTree(planRes.getResponse().getContentAsString()).get("id").asText();

        // 4. Criar contrato aguardando 1ª conexão (PENDING_ACTIVATION) + credencial PPPoE
        MvcResult contractRes = mockMvc.perform(post("/api/contracts")
                        .header("Authorization", "Bearer " + atendenteToken)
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
                                  "activateImmediately": false
                                }
                                """.formatted(customerId, addressId, planId)))
                .andExpect(status().isCreated())
                .andReturn();
        JsonNode contractJson = objectMapper.readTree(contractRes.getResponse().getContentAsString());
        String contractId = contractJson.get("id").asText();
        assertThat(contractJson.get("status").asText()).isEqualTo("PENDING_ACTIVATION");
        assertThat(contractJson.get("activatedAt").isNull()).isTrue();

        mockMvc.perform(put("/api/network/contracts/" + contractId + "/credential")
                        .header("Authorization", "Bearer " + tecnicoToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "authMode": "PPPOE",
                                  "username": "maria.500",
                                  "password": "SecretPassword1",
                                  "enabled": true
                                }
                                """))
                .andExpect(status().isOk());

        // Já deve existir no FreeRADIUS antes da 1ª conexão e sem faturas geradas
        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            String grp = jdbcTemplate.queryForObject(
                    "SELECT groupname FROM radius.radusergroup WHERE username = 'maria.500'",
                    String.class
            );
            assertThat(grp).isEqualTo("FIBRA_500M");
        });
        assertThat(listContractInvoices(atendenteToken, contractId).size()).isZero();

        // 5. Simular 1ª conexão no RADIUS (radacct) -> ativa contrato com data/hora e gera 1ª fatura
        jdbcTemplate.update("""
                INSERT INTO radius.radacct (acctsessionid, acctuniqueid, username, nasipaddress, acctstarttime)
                VALUES ('first-sess', 'first-uniq', 'maria.500', CAST('10.0.0.1' AS inet), NOW())
                """);

        mockMvc.perform(post("/api/network/check-first-connections")
                        .header("Authorization", "Bearer " + tecnicoToken))
                .andExpect(status().isOk());

        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            MvcResult cRes = mockMvc.perform(get("/api/contracts/" + contractId)
                            .header("Authorization", "Bearer " + atendenteToken))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode cJson = objectMapper.readTree(cRes.getResponse().getContentAsString());
            assertThat(cJson.get("status").asText()).isEqualTo("ACTIVE");
            assertThat(cJson.get("activatedAt").isNull()).isFalse();

            JsonNode invoices = listContractInvoices(financeiroToken, contractId);
            assertThat(invoices.size()).isEqualTo(1);
            assertThat(invoices.get(0).get("status").asText()).isEqualTo("PENDING");
        });

        String firstInvoiceId = listContractInvoices(financeiroToken, contractId).get(0).get("id").asText();

        // 6. Garantir que a rotina contínua NÃO gera 2ª fatura enquanto a 1ª está pendente
        mockMvc.perform(post("/api/billing/run-lifecycle")
                        .header("Authorization", "Bearer " + financeiroToken))
                .andExpect(status().isOk());
        assertThat(listContractInvoices(financeiroToken, contractId).size()).isEqualTo(1);

        // 7. Fluxo Evento de Rede -> Atendimento (Desconto) -> Parecer Técnico -> Aprovação Financeira (20%)
        MvcResult netEvRes = mockMvc.perform(post("/api/network/events")
                        .header("Authorization", "Bearer " + tecnicoToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "title": "Rompimento Fibra Troncal Centro",
                                  "affectedTarget": "OLT-01 / Bairro Centro",
                                  "description": "Fibra rompida por caminhão entre 14h e 18h"
                                }
                                """))
                .andExpect(status().isCreated())
                .andReturn();
        String networkEventId = objectMapper.readTree(netEvRes.getResponse().getContentAsString()).get("id").asText();

        MvcResult ticketRes = mockMvc.perform(post("/api/support/tickets")
                        .header("Authorization", "Bearer " + atendenteToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "contractId": "%s",
                                  "subject": "Queda de conexão no período da tarde",
                                  "customerReport": "Cliente ficou 4 horas sem internet e pediu abatimento.",
                                  "resolutionNotes": "Encaminhado para análise técnica de queda.",
                                  "closeImmediately": true,
                                  "requests": [
                                    {
                                      "requestType": "DISCOUNT",
                                      "requesterNotes": "Solicita desconto proporcional pela interrupção"
                                    }
                                  ]
                                }
                                """.formatted(contractId)))
                .andExpect(status().isCreated())
                .andReturn();
        String discountRequestId = objectMapper.readTree(ticketRes.getResponse().getContentAsString())
                .get("requests").get(0).get("id").asText();

        // Técnico assume e envia parecer vinculando o evento de rede
        mockMvc.perform(post("/api/support/requests/" + discountRequestId + "/claim")
                        .header("Authorization", "Bearer " + tecnicoToken))
                .andExpect(status().isOk());

        mockMvc.perform(post("/api/support/requests/" + discountRequestId + "/technical-review")
                        .header("Authorization", "Bearer " + tecnicoToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "networkEventId": "%s",
                                  "technicalOpinion": "Confirmado impacto no cliente pelo rompimento na OLT-01."
                                }
                                """.formatted(networkEventId)))
                .andExpect(status().isOk());

        // Financeiro decide conceder 20% de desconto para a próxima fatura
        mockMvc.perform(post("/api/support/requests/" + discountRequestId + "/financial-decision")
                        .header("Authorization", "Bearer " + financeiroToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "approved": true,
                                  "discountType": "PERCENTAGE",
                                  "discountValue": 20.00,
                                  "notes": "Abatimento de 20% por indisponibilidade confirmada"
                                }
                                """))
                .andExpect(status().isOk());

        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            MvcResult dRes = mockMvc.perform(get("/api/billing/discounts")
                            .param("contractId", contractId)
                            .header("Authorization", "Bearer " + financeiroToken))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode dJson = objectMapper.readTree(dRes.getResponse().getContentAsString());
            assertThat(dJson.size()).isEqualTo(1);
            assertThat(dJson.get(0).get("status").asText()).isEqualTo("PENDING_APPLICATION");
        });

        // 8. Pagar a 1ª fatura -> dispara evento que gera a 2ª fatura já abatendo os 20% (R$ 100 -> R$ 80)
        mockMvc.perform(post("/api/billing/invoices/" + firstInvoiceId + "/settle-manual")
                        .header("Authorization", "Bearer " + financeiroToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "paymentMethod": "PIX",
                                  "note": "Pix compensado"
                                }
                                """))
                .andExpect(status().isOk());

        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            JsonNode invoices = listContractInvoices(financeiroToken, contractId);
            assertThat(invoices.size()).isEqualTo(2);
            JsonNode secondInvoice = invoices.get(0); // orderByDueDateDesc -> mais nova primeiro
            assertThat(secondInvoice.get("grossAmount").decimalValue()).isEqualByComparingTo("100.00");
            assertThat(secondInvoice.get("discountAmount").decimalValue()).isEqualByComparingTo("20.00");
            assertThat(secondInvoice.get("amount").decimalValue()).isEqualByComparingTo("80.00");

            MvcResult dRes = mockMvc.perform(get("/api/billing/discounts")
                            .param("contractId", contractId)
                            .header("Authorization", "Bearer " + financeiroToken))
                    .andExpect(status().isOk())
                    .andReturn();
            assertThat(objectMapper.readTree(dRes.getResponse().getContentAsString()).get(0).get("status").asText())
                    .isEqualTo("APPLIED");
        });

        // 9. Atendimento com Solicitação de Cancelamento -> equipe de Retenção confirma cancelamento
        MvcResult cancelTicketRes = mockMvc.perform(post("/api/support/tickets")
                        .header("Authorization", "Bearer " + atendenteToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "contractId": "%s",
                                  "subject": "Pedido de cancelamento",
                                  "customerReport": "Cliente vai se mudar de cidade.",
                                  "closeImmediately": true,
                                  "requests": [
                                    {
                                      "requestType": "CANCELLATION",
                                      "requesterNotes": "Enviar para equipe de retenção tentar reversão"
                                    }
                                  ]
                                }
                                """.formatted(contractId)))
                .andExpect(status().isCreated())
                .andReturn();
        String cancelReqId = objectMapper.readTree(cancelTicketRes.getResponse().getContentAsString())
                .get("requests").get(0).get("id").asText();

        mockMvc.perform(post("/api/support/requests/" + cancelReqId + "/retention-decision")
                        .header("Authorization", "Bearer " + retencaoToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "retained": false,
                                  "notes": "Mudança para área sem cobertura, cancelamento confirmado."
                                }
                                """))
                .andExpect(status().isOk());

        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            MvcResult cRes = mockMvc.perform(get("/api/contracts/" + contractId)
                            .header("Authorization", "Bearer " + adminToken))
                    .andExpect(status().isOk())
                    .andReturn();
            assertThat(objectMapper.readTree(cRes.getResponse().getContentAsString()).get("status").asText())
                    .isEqualTo("CANCELED");

            Integer radiusEntries = jdbcTemplate.queryForObject(
                    "SELECT COUNT(*) FROM radius.radcheck WHERE username = 'maria.500'",
                    Integer.class
            );
            assertThat(radiusEntries).isZero();
        });
    }

    private JsonNode listContractInvoices(String token, String contractId) throws Exception {
        MvcResult res = mockMvc.perform(get("/api/billing/invoices")
                        .param("contractId", contractId)
                        .header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andReturn();
        return objectMapper.readTree(res.getResponse().getContentAsString());
    }

    private void createOperator(String adminToken, String email, String fullName,
                                String role, List<String> departments) throws Exception {
        mockMvc.perform(post("/api/users")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "email", email,
                                "password", "Operador@123",
                                "fullName", fullName,
                                "role", role,
                                "departments", departments
                        ))))
                .andExpect(status().isCreated());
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
