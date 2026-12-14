package com.erpisp.contracts.internal;

import com.erpisp.contracts.BillingCycleMode;
import com.erpisp.contracts.BillingTiming;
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
    @Column(name = "billing_timing", nullable = false, length = 16)
    private BillingTiming billingTiming = BillingTiming.POSTPAID;

    @Enumerated(EnumType.STRING)
    @Column(name = "billing_cycle_mode", nullable = false, length = 16)
    private BillingCycleMode billingCycleMode = BillingCycleMode.CLOSED_MONTH;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private ContractStatus status;

    @Column(name = "days_to_block_after_due", nullable = false)
    private short daysToBlockAfterDue;

    @Column(name = "start_date", nullable = false)
    private LocalDate startDate;

    @Column(name = "activated_at")
    private Instant activatedAt;

    @Column(name = "canceled_at")
    private LocalDate canceledAt;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected SubscriberContract() {}

    public SubscriberContract(UUID id, UUID customerId, UUID installationAddressId, UUID planId,
                              short billingDay, short daysToBlockAfterDue, LocalDate startDate,
                              BillingTiming billingTiming, BillingCycleMode billingCycleMode,
                              ContractStatus initialStatus, Instant activatedAt) {
        this.id = id;
        this.customerId = customerId;
        this.installationAddressId = installationAddressId;
        this.planId = planId;
        this.billingDay = billingDay;
        this.billingTiming = billingTiming != null ? billingTiming : BillingTiming.POSTPAID;
        this.billingCycleMode = billingCycleMode != null ? billingCycleMode : BillingCycleMode.CLOSED_MONTH;
        this.daysToBlockAfterDue = daysToBlockAfterDue;
        this.startDate = startDate != null ? startDate : LocalDate.now();
        this.status = initialStatus != null ? initialStatus : ContractStatus.PENDING_ACTIVATION;
        this.activatedAt = activatedAt;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getCustomerId() { return customerId; }
    public UUID getInstallationAddressId() { return installationAddressId; }
    public UUID getPlanId() { return planId; }
    public short getBillingDay() { return billingDay; }
    public BillingTiming getBillingTiming() { return billingTiming; }
    public BillingCycleMode getBillingCycleMode() { return billingCycleMode; }
    public ContractStatus getStatus() { return status; }
    public short getDaysToBlockAfterDue() { return daysToBlockAfterDue; }
    public LocalDate getStartDate() { return startDate; }
    public Instant getActivatedAt() { return activatedAt; }
    public LocalDate getCanceledAt() { return canceledAt; }
    public Instant getCreatedAt() { return createdAt; }

    public boolean activateAt(Instant timestamp) {
        if (this.status == ContractStatus.CANCELED) {
            return false;
        }
        boolean firstActivation = this.activatedAt == null;
        if (firstActivation) {
            this.activatedAt = timestamp != null ? timestamp : Instant.now();
        }
        this.status = ContractStatus.ACTIVE;
        return firstActivation;
    }

    public void updateStartDate(LocalDate startDate) {
        if (startDate != null) {
            this.startDate = startDate;
        }
    }

    public void updateBillingDay(short billingDay) {
        if (billingDay < 1 || billingDay > 28) {
            throw new IllegalArgumentException("Dia de vencimento deve estar entre 1 e 28.");
        }
        this.billingDay = billingDay;
    }

    public void activate() {
        activateAt(Instant.now());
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
