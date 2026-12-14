package com.erpisp.billing.internal;

import com.erpisp.billing.PaymentGatewayPort;
import com.erpisp.shared.BusinessException;
import org.springframework.stereotype.Component;

@Component
public class ManualPaymentGatewayAdapter implements PaymentGatewayPort {

    @Override
    public String gatewayCode() {
        return "MANUAL";
    }

    @Override
    public ChargeResponse createCharge(ChargeRequest request) {
        return new ChargeResponse(null, null, null);
    }

    @Override
    public void cancelCharge(String externalChargeId) {
        // Sem chamada externa no modo manual
    }

    @Override
    public VerifiedWebhookEvent verifyAndParseWebhook(String signatureHeader, String rawPayload) {
        throw new BusinessException("O modo MANUAL não recebe webhooks externos.");
    }
}
