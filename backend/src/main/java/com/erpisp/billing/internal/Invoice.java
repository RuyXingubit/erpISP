package com.erpisp.billing.internal;

import com.erpisp.billing.InvoiceStatus;
import com.erpisp.billing.PaymentMethod;
import jakarta.persistence.*;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

@Entity
@Table(name = "invoices", schema = "erp")
public class Invoice {

    @Id
    private UUID id;

    @Column(name = "contract_id", nullable = false)
    private UUID contractId;

    @Column(name = "period_start")
    private LocalDate periodStart;

    @Column(name = "period_end")
    private LocalDate periodEnd;

    @Column(name = "due_date", nullable = false)
    private LocalDate dueDate;

    @Column(name = "gross_amount", nullable = false, precision = 10, scale = 2)
    private BigDecimal grossAmount;

    @Column(name = "discount_amount", nullable = false, precision = 10, scale = 2)
    private BigDecimal discountAmount = BigDecimal.ZERO;

    @Column(name = "discount_summary", length = 255)
    private String discountSummary;

    @Column(nullable = false, precision = 10, scale = 2)
    private BigDecimal amount;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private InvoiceStatus status;

    @Column(name = "paid_at")
    private Instant paidAt;

    @Enumerated(EnumType.STRING)
    @Column(name = "payment_method", length = 20)
    private PaymentMethod paymentMethod;

    @Column(name = "external_gateway", length = 40)
    private String externalGateway;

    @Column(name = "external_charge_id", length = 120)
    private String externalChargeId;

    @Column(name = "pix_payload")
    private String pixPayload;

    @Column(name = "payment_url")
    private String paymentUrl;

    @Column(name = "pix_qr_code_image")
    private String pixQrCodeImage;

    @Column(name = "manual_settlement_note")
    private String manualSettlementNote;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected Invoice() {}

    public Invoice(UUID id, UUID contractId, LocalDate dueDate, BigDecimal amount) {
        this(id, contractId, null, null, dueDate, amount, amount, BigDecimal.ZERO, null, LocalDate.now());
    }

    public Invoice(UUID id, UUID contractId, LocalDate periodStart, LocalDate periodEnd,
                   LocalDate dueDate, BigDecimal grossAmount, BigDecimal netAmount,
                   BigDecimal discountAmount, String discountSummary, LocalDate referenceToday) {
        this.id = id;
        this.contractId = contractId;
        this.periodStart = periodStart;
        this.periodEnd = periodEnd;
        this.dueDate = dueDate;
        this.grossAmount = grossAmount;
        this.amount = netAmount;
        this.discountAmount = discountAmount != null ? discountAmount : BigDecimal.ZERO;
        this.discountSummary = discountSummary;
        LocalDate today = referenceToday != null ? referenceToday : LocalDate.now();
        this.status = dueDate.isBefore(today) ? InvoiceStatus.OVERDUE : InvoiceStatus.PENDING;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getContractId() { return contractId; }
    public LocalDate getPeriodStart() { return periodStart; }
    public LocalDate getPeriodEnd() { return periodEnd; }
    public LocalDate getDueDate() { return dueDate; }
    public BigDecimal getGrossAmount() { return grossAmount; }
    public BigDecimal getDiscountAmount() { return discountAmount; }
    public String getDiscountSummary() { return discountSummary; }
    public BigDecimal getAmount() { return amount; }
    public InvoiceStatus getStatus() { return status; }
    public Instant getPaidAt() { return paidAt; }
    public PaymentMethod getPaymentMethod() { return paymentMethod; }
    public String getExternalGateway() { return externalGateway; }
    public String getExternalChargeId() { return externalChargeId; }
    public String getPixPayload() { return pixPayload; }
    public String getPaymentUrl() { return paymentUrl; }
    public String getPixQrCodeImage() { return pixQrCodeImage; }
    public String getManualSettlementNote() { return manualSettlementNote; }
    public Instant getCreatedAt() { return createdAt; }

    public void attachGatewayCharge(String gateway, String chargeId, String pixPayload, String paymentUrl) {
        attachGatewayCharge(gateway, chargeId, pixPayload, paymentUrl, null);
    }

    public void attachGatewayCharge(String gateway, String chargeId, String pixPayload, String paymentUrl,
                                    String pixQrCodeImage) {
        this.externalGateway = gateway;
        this.externalChargeId = chargeId;
        this.pixPayload = pixPayload;
        this.paymentUrl = paymentUrl;
        this.pixQrCodeImage = pixQrCodeImage;
    }

    public void markPaid(PaymentMethod method, String note) {
        this.status = InvoiceStatus.PAID;
        this.paidAt = Instant.now();
        this.paymentMethod = method;
        if (note != null && !note.isBlank()) {
            this.manualSettlementNote = note.trim();
        }
    }

    public void markOverdue() {
        if (this.status == InvoiceStatus.PENDING) {
            this.status = InvoiceStatus.OVERDUE;
        }
    }

    public void cancel(String note) {
        this.status = InvoiceStatus.CANCELED;
        if (note != null && !note.isBlank()) {
            this.manualSettlementNote = note.trim();
        }
    }
}
