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

    @Column(name = "due_date", nullable = false)
    private LocalDate dueDate;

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

    @Column(name = "manual_settlement_note")
    private String manualSettlementNote;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected Invoice() {}

    public Invoice(UUID id, UUID contractId, LocalDate dueDate, BigDecimal amount) {
        this.id = id;
        this.contractId = contractId;
        this.dueDate = dueDate;
        this.amount = amount;
        this.status = dueDate.isBefore(LocalDate.now()) ? InvoiceStatus.OVERDUE : InvoiceStatus.PENDING;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getContractId() { return contractId; }
    public LocalDate getDueDate() { return dueDate; }
    public BigDecimal getAmount() { return amount; }
    public InvoiceStatus getStatus() { return status; }
    public Instant getPaidAt() { return paidAt; }
    public PaymentMethod getPaymentMethod() { return paymentMethod; }
    public String getExternalGateway() { return externalGateway; }
    public String getExternalChargeId() { return externalChargeId; }
    public String getPixPayload() { return pixPayload; }
    public String getPaymentUrl() { return paymentUrl; }
    public String getManualSettlementNote() { return manualSettlementNote; }
    public Instant getCreatedAt() { return createdAt; }

    public void attachGatewayCharge(String gateway, String chargeId, String pixPayload, String paymentUrl) {
        this.externalGateway = gateway;
        this.externalChargeId = chargeId;
        this.pixPayload = pixPayload;
        this.paymentUrl = paymentUrl;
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
