package com.erpisp.network.internal;

import com.erpisp.network.NetworkEventStatus;
import jakarta.persistence.*;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "network_events", schema = "erp")
public class NetworkEvent {

    @Id
    private UUID id;

    @Column(nullable = false, length = 160)
    private String title;

    @Column(columnDefinition = "TEXT")
    private String description;

    @Column(name = "affected_target", length = 160)
    private String affectedTarget;

    @Column(name = "started_at", nullable = false)
    private Instant startedAt;

    @Column(name = "resolved_at")
    private Instant resolvedAt;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private NetworkEventStatus status;

    @Column(nullable = false, length = 40)
    private String source = "MANUAL";

    @Column(name = "external_ref", length = 120)
    private String externalRef;

    @Column(name = "created_by_email", length = 180)
    private String createdByEmail;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected NetworkEvent() {}

    public NetworkEvent(UUID id, String title, String description, String affectedTarget,
                        Instant startedAt, Instant resolvedAt, String source,
                        String externalRef, String createdByEmail) {
        this.id = id;
        this.title = title.trim();
        this.description = description != null && !description.isBlank() ? description.trim() : null;
        this.affectedTarget = affectedTarget != null && !affectedTarget.isBlank() ? affectedTarget.trim() : null;
        this.startedAt = startedAt != null ? startedAt : Instant.now();
        this.resolvedAt = resolvedAt;
        this.status = resolvedAt != null ? NetworkEventStatus.RESOLVED : NetworkEventStatus.OPEN;
        this.source = (source != null && !source.isBlank()) ? source.trim().toUpperCase() : "MANUAL";
        this.externalRef = externalRef != null && !externalRef.isBlank() ? externalRef.trim() : null;
        this.createdByEmail = createdByEmail;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public String getTitle() { return title; }
    public String getDescription() { return description; }
    public String getAffectedTarget() { return affectedTarget; }
    public Instant getStartedAt() { return startedAt; }
    public Instant getResolvedAt() { return resolvedAt; }
    public NetworkEventStatus getStatus() { return status; }
    public String getSource() { return source; }
    public String getExternalRef() { return externalRef; }
    public String getCreatedByEmail() { return createdByEmail; }
    public Instant getCreatedAt() { return createdAt; }

    public void resolve(Instant resolvedAt) {
        this.status = NetworkEventStatus.RESOLVED;
        this.resolvedAt = resolvedAt != null ? resolvedAt : Instant.now();
    }
}
