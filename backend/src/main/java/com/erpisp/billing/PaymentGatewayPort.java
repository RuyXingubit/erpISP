package com.erpisp.billing;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.UUID;

/**
 * Porta Hexagonal plugável para adaptadores de cobrança bancária (ex.: Xingubit Pay, Efí, Inter).
 * No MVP opera por padrão com o adaptador MANUAL sem exigir chaves externas.
 */
public interface PaymentGatewayPort {

    record ChargeRequest(
            UUID invoiceId,
            UUID customerId,
            String customerName,
            BigDecimal amount,
            LocalDate dueDate
    ) {}

    record ChargeResponse(
            String externalChargeId,
            String pixPayload,
            String paymentUrl,
            String pixQrCodeImage
    ) {
        public ChargeResponse(String externalChargeId, String pixPayload, String paymentUrl) {
            this(externalChargeId, pixPayload, paymentUrl, null);
        }
    }

    record VerifiedWebhookEvent(
            String eventId,
            String externalChargeId,
            boolean paymentConfirmed,
            PaymentMethod paymentMethod
    ) {}

    String gatewayCode();

    ChargeResponse createCharge(ChargeRequest request);

    void cancelCharge(String externalChargeId);

    VerifiedWebhookEvent verifyAndParseWebhook(String signatureHeader, String rawPayload);
}
