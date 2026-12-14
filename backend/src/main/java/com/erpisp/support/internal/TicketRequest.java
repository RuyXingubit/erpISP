package com.erpisp.support.internal;

import com.erpisp.billing.DiscountType;
import com.erpisp.shared.Department;
import com.erpisp.support.TicketRequestStage;
import com.erpisp.support.TicketRequestType;
import jakarta.persistence.*;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "ticket_requests", schema = "erp")
public class TicketRequest {

    @Id
    private UUID id;

    @Version
    @Column(nullable = false)
    private long version;

    @Column(name = "ticket_id", nullable = false)
    private UUID ticketId;

    @Column(name = "customer_id", nullable = false)
    private UUID customerId;

    @Column(name = "contract_id", nullable = false)
    private UUID contractId;

    @Enumerated(EnumType.STRING)
    @Column(name = "request_type", nullable = false, length = 24)
    private TicketRequestType requestType;

    @Enumerated(EnumType.STRING)
    @Column(name = "stage_status", nullable = false, length = 32)
    private TicketRequestStage stageStatus;

    @Enumerated(EnumType.STRING)
    @Column(name = "target_department", nullable = false, length = 24)
    private Department targetDepartment;

    @Column(name = "assigned_user_id")
    private UUID assignedUserId;

    @Column(name = "assigned_user_name", length = 160)
    private String assignedUserName;

    @Column(name = "requester_notes", nullable = false, columnDefinition = "TEXT")
    private String requesterNotes;

    @Column(name = "requested_billing_day")
    private Short requestedBillingDay;

    @Column(name = "network_event_id")
    private UUID networkEventId;

    @Column(name = "technical_opinion", columnDefinition = "TEXT")
    private String technicalOpinion;

    @Column(name = "technical_reviewer_name", length = 160)
    private String technicalReviewerName;

    @Column(name = "technical_reviewed_at")
    private Instant technicalReviewedAt;

    @Column(name = "financial_decision_notes", columnDefinition = "TEXT")
    private String financialDecisionNotes;

    @Enumerated(EnumType.STRING)
    @Column(name = "discount_type", length = 16)
    private DiscountType discountType;

    @Column(name = "discount_value", precision = 10, scale = 2)
    private BigDecimal discountValue;

    @Column(name = "resolved_by_name", length = 160)
    private String resolvedByName;

    @Column(name = "resolved_at")
    private Instant resolvedAt;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected TicketRequest() {}

    public TicketRequest(UUID id, UUID ticketId, UUID customerId, UUID contractId,
                         TicketRequestType requestType, TicketRequestStage stageStatus,
                         Department targetDepartment, UUID assignedUserId, String assignedUserName,
                         String requesterNotes, Short requestedBillingDay) {
        this.id = id;
        this.ticketId = ticketId;
        this.customerId = customerId;
        this.contractId = contractId;
        this.requestType = requestType;
        this.stageStatus = stageStatus;
        this.targetDepartment = targetDepartment;
        this.assignedUserId = assignedUserId;
        this.assignedUserName = assignedUserName;
        this.requesterNotes = requesterNotes.trim();
        this.requestedBillingDay = requestedBillingDay;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public long getVersion() { return version; }
    public UUID getTicketId() { return ticketId; }
    public UUID getCustomerId() { return customerId; }
    public UUID getContractId() { return contractId; }
    public TicketRequestType getRequestType() { return requestType; }
    public TicketRequestStage getStageStatus() { return stageStatus; }
    public Department getTargetDepartment() { return targetDepartment; }
    public UUID getAssignedUserId() { return assignedUserId; }
    public String getAssignedUserName() { return assignedUserName; }
    public String getRequesterNotes() { return requesterNotes; }
    public Short getRequestedBillingDay() { return requestedBillingDay; }
    public UUID getNetworkEventId() { return networkEventId; }
    public String getTechnicalOpinion() { return technicalOpinion; }
    public String getTechnicalReviewerName() { return technicalReviewerName; }
    public Instant getTechnicalReviewedAt() { return technicalReviewedAt; }
    public String getFinancialDecisionNotes() { return financialDecisionNotes; }
    public DiscountType getDiscountType() { return discountType; }
    public BigDecimal getDiscountValue() { return discountValue; }
    public String getResolvedByName() { return resolvedByName; }
    public Instant getResolvedAt() { return resolvedAt; }
    public Instant getCreatedAt() { return createdAt; }

    public void claim(UUID userId, String userName) {
        this.assignedUserId = userId;
        this.assignedUserName = userName;
    }

    public void reassign(Department department, UUID userId, String userName) {
        if (department != null) {
            this.targetDepartment = department;
        }
        this.assignedUserId = userId;
        this.assignedUserName = userName;
    }

    public void recordTechnicalOpinionAndForwardToFinancial(UUID networkEventId, String opinion, String reviewerName) {
        this.networkEventId = networkEventId;
        this.technicalOpinion = opinion.trim();
        this.technicalReviewerName = reviewerName;
        this.technicalReviewedAt = Instant.now();
        this.stageStatus = TicketRequestStage.PENDING_FINANCIAL;
        this.targetDepartment = Department.FINANCEIRO;
        this.assignedUserId = null;
        this.assignedUserName = null;
    }

    public void completeTechnicalRequest(UUID networkEventId, String opinion, String reviewerName) {
        this.networkEventId = networkEventId;
        this.technicalOpinion = opinion.trim();
        this.technicalReviewerName = reviewerName;
        this.technicalReviewedAt = Instant.now();
        this.stageStatus = TicketRequestStage.COMPLETED;
        this.resolvedByName = reviewerName;
        this.resolvedAt = Instant.now();
    }

    public void approveDiscount(DiscountType discountType, BigDecimal discountValue, String notes, String resolverName) {
        this.discountType = discountType;
        this.discountValue = discountValue;
        this.financialDecisionNotes = (notes != null && !notes.isBlank()) ? notes.trim() : null;
        this.stageStatus = TicketRequestStage.APPROVED;
        this.resolvedByName = resolverName;
        this.resolvedAt = Instant.now();
    }

    public void approveFinancialReview(String notes, String resolverName) {
        this.financialDecisionNotes = (notes != null && !notes.isBlank()) ? notes.trim() : null;
        this.stageStatus = TicketRequestStage.APPROVED;
        this.resolvedByName = resolverName;
        this.resolvedAt = Instant.now();
    }

    public void rejectFinancial(String notes, String resolverName) {
        this.financialDecisionNotes = notes.trim();
        this.stageStatus = TicketRequestStage.REJECTED;
        this.resolvedByName = resolverName;
        this.resolvedAt = Instant.now();
    }

    public void resolveRetention(boolean retained, DiscountType discountType, BigDecimal discountValue,
                                 String notes, String resolverName) {
        this.financialDecisionNotes = (notes != null && !notes.isBlank()) ? notes.trim() : null;
        this.discountType = discountType;
        this.discountValue = discountValue;
        this.stageStatus = retained ? TicketRequestStage.RETAINED : TicketRequestStage.CANCELED_CONFIRMED;
        this.resolvedByName = resolverName;
        this.resolvedAt = Instant.now();
    }
}
