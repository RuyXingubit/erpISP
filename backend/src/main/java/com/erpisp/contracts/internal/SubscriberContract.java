package com.erpisp.contracts.internal;

import com.erpisp.contracts.ContractStatus;
import jakarta.persistence.*;

import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

@Entity
@Table(name = "contracts", schema = "erp")
public class SubscriberContract {

    @Id
    private UUID id;

    @Column(name = "customer_id", nullable = false)
    private UUID customerId;

    @Column(name = "installation_address_id", nullable = false)
    private UUID installationAddressId;

    @Column(name = "plan_id", nullable = false)
    private UUID planId;

    @Column(name = "billing_day", nullable = false)
    private short billingDay;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ContractStatus status;

    @Column(name = "days_to_block_after_due", nullable = false)
    private short daysToBlockAfterDue;

    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;

    @Column(name = "canceled_at")
    private LocalDate canceledAt;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected SubscriberContract() {}

    public SubscriberContract(UUID id, UUID customerId, UUID installationAddressId, UUID planId,
                              short billingDay, short daysToBlockAfterDue, LocalDate startDate,
                              ContractStatus initialStatus) {
        this.id = id;
        this.customerId = customerId;
        this.installationAddressId = installationAddressId;
        this.planId = planId;
        this.billingDay = billingDay;
        this.daysToBlockAfterDue = daysToBlockAfterDue;
        this.startDate = startDate != null ? startDate : LocalDate.now();
        this.status = initialStatus != null ? initialStatus : ContractStatus.ACTIVE;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getCustomerId() { return customerId; }
    public UUID getInstallationAddressId() { return installationAddressId; }
    public UUID getPlanId() { return planId; }
    public short getBillingDay() { return billingDay; }
    public ContractStatus getStatus() { return status; }
    public short getDaysToBlockAfterDue() { return daysToBlockAfterDue; }
    public LocalDate getStartDate() { return startDate; }
    public LocalDate getCanceledAt() { return canceledAt; }
    public Instant getCreatedAt() { return createdAt; }

    public void activate() {
        this.status = ContractStatus.ACTIVE;
    }

    public void block() {
        this.status = ContractStatus.BLOCKED;
    }

    public void cancel() {
        this.status = ContractStatus.CANCELED;
        this.canceledAt = LocalDate.now();
    }

    public void changePlan(UUID newPlanId) {
        this.planId = newPlanId;
    }
}
