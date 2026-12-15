package com.erpisp.billing.internal;

import com.erpisp.billing.PaymentGatewayPort;
import com.erpisp.billing.PaymentMethod;
import com.erpisp.customers.CustomerLookupApi;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ProviderClock;
import com.erpisp.shared.SecretCryptoService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.math.BigDecimal;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.function.Function;

@Component
public class XingubitPayGatewayAdapter implements PaymentGatewayPort {

    private static final Logger log = LoggerFactory.getLogger(XingubitPayGatewayAdapter.class);
    private static final String DEFAULT_BASE_URL = "https://pay.xingubit.com.br";

    private final PaymentGatewayConfigRepository gatewayConfigRepository;
    private final CustomerLookupApi customerLookupApi;
    private final SecretCryptoService secretCryptoService;
    private final ProviderClock providerClock;
    private final ObjectMapper objectMapper;
    private final HttpClient httpClient;
    private final ConcurrentMap<String, CachedToken> tokenCache = new ConcurrentHashMap<>();

    private record CachedToken(String accessToken, Instant expiresAt) {}

    private record ResolvedConfig(
            String baseUrl,
            String clientId,
            String clientSecret,
            PaymentGatewayConfig entity
    ) {}

    public XingubitPayGatewayAdapter(PaymentGatewayConfigRepository gatewayConfigRepository,
                                     CustomerLookupApi customerLookupApi,
                                     SecretCryptoService secretCryptoService,
                                     ProviderClock providerClock,
                                     ObjectMapper objectMapper) {
        this.gatewayConfigRepository = gatewayConfigRepository;
        this.customerLookupApi = customerLookupApi;
        this.secretCryptoService = secretCryptoService;
        this.providerClock = providerClock;
        this.objectMapper = objectMapper;
        this.httpClient = HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .build();
    }

    @Override
    public String gatewayCode() {
        return "XINGUBIT";
    }

    public void invalidateTokenCache() {
        tokenCache.clear();
    }

    public BillingService.GatewayConnectionTestResult testConnection() {
        Optional<PaymentGatewayConfig> optConfig = gatewayConfigRepository.findByGatewayCodeIgnoreCase("XINGUBIT");
        if (optConfig.isEmpty()) {
            return new BillingService.GatewayConnectionTestResult(
                    false,
                    "Configure e salve o Client ID e o Client Secret antes de testar a conexão."
            );
        }
        PaymentGatewayConfig config = optConfig.get();
        String clientId = decryptTrimmed(config.getClientIdEncrypted());
        String clientSecret = decryptTrimmed(config.getClientSecretEncrypted());
        if (clientId == null || clientId.isBlank() || clientSecret == null || clientSecret.isBlank()) {
            return new BillingService.GatewayConnectionTestResult(
                    false,
                    "Configure e salve o Client ID e o Client Secret antes de testar a conexão."
            );
        }
        ResolvedConfig cfg = new ResolvedConfig(resolveBaseUrl(config.getBaseUrlOverride()), clientId, clientSecret, config);
        try {
            getAccessToken(cfg, true);
            return new BillingService.GatewayConnectionTestResult(
                    true,
                    "Conexão OAuth 2.0 com Xingubit Pay validada com sucesso."
            );
        } catch (Exception ex) {
            return new BillingService.GatewayConnectionTestResult(
                    false,
                    ex.getMessage() != null ? ex.getMessage() : "Falha ao autenticar na API Xingubit Pay."
            );
        }
    }

    @Override
    public ChargeResponse createCharge(ChargeRequest req) {
        ResolvedConfig cfg = resolveConfig(true);
        CustomerLookupApi.CustomerSummary customer = customerLookupApi.findCustomer(req.customerId())
                .orElseThrow(() -> new BusinessException("Cliente não encontrado para emissão da cobrança Pix."));

        String cleanCpfCnpj = customer.document() == null ? "" : customer.document().replaceAll("\\D", "");
        if (cleanCpfCnpj.isBlank()) {
            throw new BusinessException("Cliente sem CPF/CNPJ válido para emissão de cobrança Pix.");
        }
        String customerName = (customer.name() != null && !customer.name().isBlank())
                ? customer.name().trim()
                : (req.customerName() != null && !req.customerName().isBlank() ? req.customerName().trim() : "Cliente");

        PaymentGatewayConfig entity = cfg.entity();
        boolean useCobv = "COBV".equalsIgnoreCase(entity.getChargeModality())
                && req.dueDate() != null
                && !req.dueDate().isBefore(providerClock.today());

        Map<String, Object> amountMap = new LinkedHashMap<>();
        amountMap.put("original", req.amount());
        if (useCobv) {
            if (entity.getDailyInterestAmount() != null
                    && entity.getDailyInterestAmount().compareTo(BigDecimal.ZERO) > 0) {
                amountMap.put("interest", Map.of(
                        "type", "VALOR_DIAS_CORRIDOS",
                        "value", entity.getDailyInterestAmount()
                ));
            }
            if (entity.getFinePercent() != null
                    && entity.getFinePercent().compareTo(BigDecimal.ZERO) > 0) {
                amountMap.put("fine", Map.of(
                        "type", "PERCENTUAL",
                        "value", entity.getFinePercent()
                ));
            }
        }

        Map<String, Object> bodyMap = new LinkedHashMap<>();
        bodyMap.put("paymentMethod", "PIX");
        bodyMap.put("description", "Fatura " + req.invoiceId());
        if (useCobv) {
            bodyMap.put("calendar", Map.of(
                    "dueDate", req.dueDate().toString(),
                    "validityAfterDue", entity.getValidityAfterDueDays()
            ));
        }
        bodyMap.put("amount", amountMap);
        bodyMap.put("payer", Map.of(
                "name", customerName,
                "document", cleanCpfCnpj
        ));
        bodyMap.put("metadata", Map.of(
                "externalContractId", req.invoiceId().toString(),
                "subscriptionId", req.invoiceId().toString()
        ));

        String requestBody;
        try {
            requestBody = objectMapper.writeValueAsString(bodyMap);
        } catch (Exception ex) {
            throw new BusinessException("Falha ao serializar cobrança Xingubit Pay: " + ex.getMessage());
        }

        HttpResponse<String> response = sendAuthenticated(cfg, token -> HttpRequest.newBuilder()
                .uri(URI.create(cfg.baseUrl() + "/v1/charges"))
                .timeout(Duration.ofSeconds(20))
                .header("Authorization", "Bearer " + token)
                .header("Content-Type", "application/json")
                .header("Accept", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(requestBody, StandardCharsets.UTF_8))
                .build());

        if (response.statusCode() != 200 && response.statusCode() != 201) {
            throw new BusinessException("Erro ao criar cobrança Pix na Xingubit Pay (HTTP "
                    + response.statusCode() + "): " + abbreviate(response.body()));
        }

        JsonNode resJson = readJson(response.body(), "Resposta inválida ao criar cobrança Pix na Xingubit Pay.");
        String txId = nonBlankText(resJson.path("txId"));
        if (txId == null) {
            throw new BusinessException("Xingubit Pay não retornou txId da cobrança Pix.");
        }
        String pixPayload = firstNonBlank(
                resJson.path("pixCopiaECola"),
                resJson.path("qrCodeText"),
                resJson.path("qrCode")
        );
        String pixQrCodeImage = nonBlankText(resJson.path("qrCodeImage"));

        return new ChargeResponse(txId, pixPayload, null, pixQrCodeImage);
    }

    @Override
    public void cancelCharge(String externalChargeId) {
        if (externalChargeId == null || externalChargeId.isBlank()) {
            return;
        }
        Optional<PaymentGatewayConfig> optConfig = gatewayConfigRepository.findByGatewayCodeIgnoreCase("XINGUBIT");
        if (optConfig.isEmpty()) {
            log.warn("Configuração Xingubit Pay ausente ao cancelar cobrança {}", externalChargeId);
            return;
        }
        PaymentGatewayConfig config = optConfig.get();
        String clientId = decryptTrimmed(config.getClientIdEncrypted());
        String clientSecret = decryptTrimmed(config.getClientSecretEncrypted());
        if (clientId == null || clientId.isBlank() || clientSecret == null || clientSecret.isBlank()) {
            log.warn("Credenciais Xingubit Pay ausentes ao cancelar cobrança {}", externalChargeId);
            return;
        }
        ResolvedConfig cfg = new ResolvedConfig(resolveBaseUrl(config.getBaseUrlOverride()), clientId, clientSecret, config);
        String encodedTxId = URLEncoder.encode(externalChargeId.trim(), StandardCharsets.UTF_8);

        try {
            HttpResponse<String> response = sendAuthenticated(cfg, token -> HttpRequest.newBuilder()
                    .uri(URI.create(cfg.baseUrl() + "/v1/charges/" + encodedTxId))
                    .timeout(Duration.ofSeconds(15))
                    .header("Authorization", "Bearer " + token)
                    .header("Content-Type", "application/json")
                    .header("Accept", "application/json")
                    .method("PATCH", HttpRequest.BodyPublishers.ofString("{}", StandardCharsets.UTF_8))
                    .build());

            if (response.statusCode() == 404) {
                return;
            }
            if (response.statusCode() < 200 || response.statusCode() >= 300) {
                log.warn("Falha ao cancelar cobrança {} na Xingubit Pay (HTTP {}): {}",
                        externalChargeId, response.statusCode(), abbreviate(response.body()));
            }
        } catch (Exception ex) {
            log.warn("Erro de rede ao cancelar cobrança {} na Xingubit Pay (cancelamento local preservado): {}",
                    externalChargeId, ex.getMessage());
        }
    }

    @Override
    public VerifiedWebhookEvent verifyAndParseWebhook(String signatureHeader, String rawPayload) {
        JsonNode payload = readJson(rawPayload, "Payload de webhook Xingubit Pay inválido.");
        String txId = nonBlankText(payload.path("txId"));
        if (txId == null) {
            throw new BusinessException("Webhook Xingubit Pay inválido: txId ausente.");
        }
        String status = nonBlankText(payload.path("status"));
        String e2eId = nonBlankText(payload.path("e2eId"));

        if (!isPaidStatus(status)) {
            String normalizedStatus = status != null ? status : "UNKNOWN";
            return new VerifiedWebhookEvent("ign:" + txId + ":" + normalizedStatus, txId, false, PaymentMethod.PIX);
        }

        // Zero-Trust Revalidation via GET /v1/charges/{txId}
        ResolvedConfig cfg = resolveConfig(false);
        String encodedTxId = URLEncoder.encode(txId, StandardCharsets.UTF_8);
        HttpResponse<String> response = sendAuthenticated(cfg, token -> HttpRequest.newBuilder()
                .uri(URI.create(cfg.baseUrl() + "/v1/charges/" + encodedTxId))
                .timeout(Duration.ofSeconds(15))
                .header("Authorization", "Bearer " + token)
                .header("Accept", "application/json")
                .GET()
                .build());

        if (response.statusCode() != 200) {
            throw new BusinessException("Pagamento não confirmado na consulta autoritativa Xingubit Pay para txId " + txId);
        }
        JsonNode authoritative = readJson(response.body(),
                "Pagamento não confirmado na consulta autoritativa Xingubit Pay para txId " + txId);
        String authoritativeStatus = nonBlankText(authoritative.path("status"));
        if (!isPaidStatus(authoritativeStatus)) {
            throw new BusinessException("Pagamento não confirmado na consulta autoritativa Xingubit Pay para txId " + txId);
        }

        String eventId = (e2eId != null && !e2eId.isBlank()) ? e2eId.trim() : ("paid:" + txId.trim());
        return new VerifiedWebhookEvent(eventId, txId.trim(), true, PaymentMethod.PIX);
    }

    private ResolvedConfig resolveConfig(boolean requireEnabled) {
        PaymentGatewayConfig config = gatewayConfigRepository.findByGatewayCodeIgnoreCase("XINGUBIT")
                .orElseThrow(() -> new BusinessException(
                        "Ative e configure o gateway Xingubit Pay em Configurações -> Cobrança."));
        if (requireEnabled && !config.isEnabled()) {
            throw new BusinessException(
                    "Ative e configure o gateway Xingubit Pay em Configurações -> Cobrança.");
        }
        String clientId = decryptTrimmed(config.getClientIdEncrypted());
        String clientSecret = decryptTrimmed(config.getClientSecretEncrypted());
        if (clientId == null || clientId.isBlank() || clientSecret == null || clientSecret.isBlank()) {
            throw new BusinessException("Credenciais Client ID e Client Secret do Xingubit Pay não configuradas.");
        }
        return new ResolvedConfig(resolveBaseUrl(config.getBaseUrlOverride()), clientId, clientSecret, config);
    }

    private String getAccessToken(ResolvedConfig cfg, boolean forceRefresh) {
        String cacheKey = cfg.baseUrl() + "|" + cfg.clientId();
        if (!forceRefresh) {
            CachedToken cached = tokenCache.get(cacheKey);
            if (cached != null && Instant.now().isBefore(cached.expiresAt())) {
                return cached.accessToken();
            }
        } else {
            tokenCache.remove(cacheKey);
        }

        String formBody = "client_id=" + URLEncoder.encode(cfg.clientId(), StandardCharsets.UTF_8)
                + "&client_secret=" + URLEncoder.encode(cfg.clientSecret(), StandardCharsets.UTF_8);

        HttpRequest request = HttpRequest.newBuilder()
                .uri(URI.create(cfg.baseUrl() + "/v1/oauth/token"))
                .timeout(Duration.ofSeconds(20))
                .header("Content-Type", "application/x-www-form-urlencoded")
                .header("Accept", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(formBody, StandardCharsets.UTF_8))
                .build();

        HttpResponse<String> response = sendHttp(request);
        if (response.statusCode() < 200 || response.statusCode() >= 300) {
            throw new BusinessException("Falha na autenticação OAuth 2.0 Xingubit Pay (HTTP "
                    + response.statusCode() + "). Verifique Client ID e Client Secret.");
        }

        JsonNode json = readJson(response.body(), "Resposta inválida ao autenticar na API Xingubit Pay.");
        String accessToken = nonBlankText(json.path("access_token"));
        if (accessToken == null) {
            throw new BusinessException("Token OAuth 2.0 ausente na resposta da API Xingubit Pay.");
        }

        long expiresIn = 3600L;
        JsonNode expiresNode = json.path("expires_in");
        if (expiresNode.isNumber()) {
            expiresIn = expiresNode.asLong(3600L);
        } else if (expiresNode.isTextual()) {
            try {
                expiresIn = Long.parseLong(expiresNode.asText().trim());
            } catch (NumberFormatException ignored) {
                expiresIn = 3600L;
            }
        }
        long ttlSeconds = Math.max(0L, expiresIn - 60L);
        if (ttlSeconds > 0L) {
            tokenCache.put(cacheKey, new CachedToken(accessToken, Instant.now().plusSeconds(ttlSeconds)));
        } else {
            tokenCache.remove(cacheKey);
        }
        return accessToken;
    }

    private HttpResponse<String> sendAuthenticated(ResolvedConfig cfg, Function<String, HttpRequest> builder) {
        String token = getAccessToken(cfg, false);
        HttpResponse<String> response = sendHttp(builder.apply(token));
        if (response.statusCode() == 401) {
            tokenCache.remove(cfg.baseUrl() + "|" + cfg.clientId());
            String freshToken = getAccessToken(cfg, true);
            response = sendHttp(builder.apply(freshToken));
        }
        return response;
    }

    private HttpResponse<String> sendHttp(HttpRequest request) {
        try {
            return httpClient.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new BusinessException("Interrupção durante chamada à API Xingubit Pay.");
        } catch (IOException ex) {
            throw new BusinessException("Falha de comunicação com a API Xingubit Pay: " + ex.getMessage());
        }
    }

    private JsonNode readJson(String raw, String errorMessage) {
        if (raw == null || raw.isBlank()) {
            throw new BusinessException(errorMessage);
        }
        try {
            return objectMapper.readTree(raw);
        } catch (Exception ex) {
            throw new BusinessException(errorMessage);
        }
    }

    private String decryptTrimmed(String encrypted) {
        if (encrypted == null || encrypted.isBlank()) {
            return null;
        }
        String decrypted = secretCryptoService.decrypt(encrypted);
        return decrypted != null ? decrypted.trim() : null;
    }

    private static String resolveBaseUrl(String baseUrlOverride) {
        if (baseUrlOverride == null || baseUrlOverride.isBlank()) {
            return DEFAULT_BASE_URL;
        }
        return baseUrlOverride.trim().replaceAll("/+$", "");
    }

    private static boolean isPaidStatus(String status) {
        return "PAID".equalsIgnoreCase(status) || "CONCLUIDA".equalsIgnoreCase(status);
    }

    private static String nonBlankText(JsonNode node) {
        if (node == null || node.isMissingNode() || node.isNull()) {
            return null;
        }
        String text = node.asText(null);
        if (text == null) {
            return null;
        }
        String trimmed = text.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private static String firstNonBlank(JsonNode... nodes) {
        for (JsonNode node : nodes) {
            String text = nonBlankText(node);
            if (text != null) {
                return text;
            }
        }
        return null;
    }

    private static String abbreviate(String body) {
        if (body == null || body.isBlank()) {
            return "(sem detalhes)";
        }
        String trimmed = body.trim();
        return trimmed.length() > 300 ? trimmed.substring(0, 297) + "..." : trimmed;
    }
}
