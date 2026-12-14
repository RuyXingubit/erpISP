package com.erpisp.support.internal;

import com.erpisp.support.TicketStatus;
import jakarta.persistence.*;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "support_tickets", schema = "erp")
public class SupportTicket {

    @Id
    private UUID id;

    @Column(name = "customer_id", nullable = false)
    private UUID customerId;

    @Column(name = "contract_id", nullable = false)
    private UUID contractId;

    @Column(nullable = false, length = 160)
    private String subject;

    @Column(name = "customer_report", nullable = false, columnDefinition = "TEXT")
    private String customerReport;

    @Column(name = "resolution_notes", columnDefinition = "TEXT")
    private String resolutionNotes;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private TicketStatus status;

    @Column(name = "opened_by_user_id")
    private UUID openedByUserId;

    @Column(name = "opened_by_name", length = 160)
    private String openedByName;

    @Column(name = "closed_at")
    private Instant closedAt;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected SupportTicket() {}

    public SupportTicket(UUID id, UUID customerId, UUID contractId, String subject,
                         String customerReport, UUID openedByUserId, String openedByName) {
        this.id = id;
        this.customerId = customerId;
        this.contractId = contractId;
        this.subject = subject.trim();
        this.customerReport = customerReport.trim();
        this.status = TicketStatus.OPEN;
        this.openedByUserId = openedByUserId;
        this.openedByName = openedByName;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getCustomerId() { return customerId; }
    public UUID getContractId() { return contractId; }
    public String getSubject() { return subject; }
    public String getCustomerReport() { return customerReport; }
    public String getResolutionNotes() { return resolutionNotes; }
    public TicketStatus getStatus() { return status; }
    public UUID getOpenedByUserId() { return openedByUserId; }
    public String getOpenedByName() { return openedByName; }
    public Instant getClosedAt() { return closedAt; }
    public Instant getCreatedAt() { return createdAt; }

    public void close(String resolutionNotes) {
        this.status = TicketStatus.CLOSED;
        this.closedAt = Instant.now();
        if (resolutionNotes != null && !resolutionNotes.isBlank()) {
            this.resolutionNotes = resolutionNotes.trim();
        }
    }
}
