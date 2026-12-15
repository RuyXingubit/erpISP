package com.erpisp.billing.internal;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.math.BigDecimal;
import java.time.Instant;

@Entity
@Table(name = "payment_gateway_configs", schema = "erp")
public class PaymentGatewayConfig {

    @Id
    @Column(name = "gateway_code", length = 40)
    private String gatewayCode;

    @Column(nullable = false)
    private boolean enabled;

    @Column(name = "default_gateway", nullable = false)
    private boolean defaultGateway;

    @Column(name = "base_url_override", length = 255)
    private String baseUrlOverride;

    @Column(name = "client_id_encrypted")
    private String clientIdEncrypted;

    @Column(name = "client_secret_encrypted")
    private String clientSecretEncrypted;

    @Column(name = "charge_modality", nullable = false, length = 20)
    private String chargeModality = "COBV";

    @Column(name = "validity_after_due_days", nullable = false)
    private int validityAfterDueDays = 30;

    @Column(name = "fine_percent", nullable = false, precision = 5, scale = 2)
    private BigDecimal finePercent = BigDecimal.ZERO;

    @Column(name = "daily_interest_amount", nullable = false, precision = 10, scale = 2)
    private BigDecimal dailyInterestAmount = BigDecimal.ZERO;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt = Instant.now();

    protected PaymentGatewayConfig() {}

    public PaymentGatewayConfig(String gatewayCode) {
        this.gatewayCode = gatewayCode.trim().toUpperCase();
        this.enabled = false;
        this.defaultGateway = false;
        this.chargeModality = "COBV";
        this.validityAfterDueDays = 30;
        this.finePercent = BigDecimal.ZERO;
        this.dailyInterestAmount = BigDecimal.ZERO;
        this.updatedAt = Instant.now();
    }

    public String getGatewayCode() { return gatewayCode; }
    public boolean isEnabled() { return enabled; }
    public boolean isDefaultGateway() { return defaultGateway; }
    public String getBaseUrlOverride() { return baseUrlOverride; }
    public String getClientIdEncrypted() { return clientIdEncrypted; }
    public String getClientSecretEncrypted() { return clientSecretEncrypted; }
    public String getChargeModality() { return chargeModality; }
    public int getValidityAfterDueDays() { return validityAfterDueDays; }
    public BigDecimal getFinePercent() { return finePercent; }
    public BigDecimal getDailyInterestAmount() { return dailyInterestAmount; }
    public Instant getUpdatedAt() { return updatedAt; }

    public void setDefaultGateway(boolean defaultGateway) {
        this.defaultGateway = defaultGateway;
        this.updatedAt = Instant.now();
    }

    public void update(boolean enabled,
                       boolean defaultGateway,
                       String chargeModality,
                       int validityAfterDueDays,
                       BigDecimal finePercent,
                       BigDecimal dailyInterestAmount,
                       String baseUrlOverride,
                       String clientIdEncrypted,
                       String clientSecretEncrypted) {
        this.enabled = enabled;
        this.defaultGateway = defaultGateway;
        this.chargeModality = chargeModality;
        this.validityAfterDueDays = validityAfterDueDays;
        this.finePercent = finePercent;
        this.dailyInterestAmount = dailyInterestAmount;
        this.baseUrlOverride = baseUrlOverride;
        this.clientIdEncrypted = clientIdEncrypted;
        this.clientSecretEncrypted = clientSecretEncrypted;
        this.updatedAt = Instant.now();
    }
}
