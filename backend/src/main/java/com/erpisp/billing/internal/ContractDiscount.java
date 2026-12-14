package com.erpisp.billing.internal;

import com.erpisp.billing.DiscountStatus;
import com.erpisp.billing.DiscountType;
import jakarta.persistence.*;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "contract_discounts", schema = "erp")
public class ContractDiscount {

    @Id
    private UUID id;

    @Column(name = "contract_id", nullable = false)
    private UUID contractId;

    @Column(name = "source_ticket_request_id", unique = true)
    private UUID sourceTicketRequestId;

    @Enumerated(EnumType.STRING)
    @Column(name = "discount_type", nullable = false, length = 16)
    private DiscountType discountType;

    @Column(name = "discount_value", nullable = false, precision = 10, scale = 2)
    private BigDecimal discountValue;

    @Column(nullable = false, length = 500)
    private String reason;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 24)
    private DiscountStatus status;

    @Column(name = "applied_invoice_id")
    private UUID appliedInvoiceId;

    @Column(name = "granted_by_email", length = 180)
    private String grantedByEmail;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(name = "applied_at")
    private Instant appliedAt;

    protected ContractDiscount() {}

    public ContractDiscount(UUID id, UUID contractId, UUID sourceTicketRequestId,
                            DiscountType discountType, BigDecimal discountValue,
                            String reason, String grantedByEmail) {
        this.id = id;
        this.contractId = contractId;
        this.sourceTicketRequestId = sourceTicketRequestId;
        this.discountType = discountType;
        this.discountValue = discountValue;
        this.reason = reason.trim();
        this.status = DiscountStatus.PENDING_APPLICATION;
        this.grantedByEmail = grantedByEmail;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getContractId() { return contractId; }
    public UUID getSourceTicketRequestId() { return sourceTicketRequestId; }
    public DiscountType getDiscountType() { return discountType; }
    public BigDecimal getDiscountValue() { return discountValue; }
    public String getReason() { return reason; }
    public DiscountStatus getStatus() { return status; }
    public UUID getAppliedInvoiceId() { return appliedInvoiceId; }
    public String getGrantedByEmail() { return grantedByEmail; }
    public Instant getCreatedAt() { return createdAt; }
    public Instant getAppliedAt() { return appliedAt; }

    public void markApplied(UUID invoiceId) {
        this.status = DiscountStatus.APPLIED;
        this.appliedInvoiceId = invoiceId;
        this.appliedAt = Instant.now();
    }

    public void revertToPending() {
        this.status = DiscountStatus.PENDING_APPLICATION;
        this.appliedInvoiceId = null;
        this.appliedAt = null;
    }

    public void cancel() {
        if (this.status == DiscountStatus.PENDING_APPLICATION) {
            this.status = DiscountStatus.CANCELED;
        }
    }
}
