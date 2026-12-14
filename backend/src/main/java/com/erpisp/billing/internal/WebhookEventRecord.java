package com.erpisp.billing.internal;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "webhook_events", schema = "erp")
public class WebhookEventRecord {

    @Id
    private UUID id;

    @Column(nullable = false, length = 40)
    private String gateway;

    @Column(name = "event_id", nullable = false, length = 160)
    private String eventId;

    @Column(nullable = false)
    private String payload;

    @Column(name = "received_at", nullable = false, updatable = false)
    private Instant receivedAt = Instant.now();

    protected WebhookEventRecord() {}

    public WebhookEventRecord(UUID id, String gateway, String eventId, String payload) {
        this.id = id;
        this.gateway = gateway.trim().toUpperCase();
        this.eventId = eventId.trim();
        this.payload = payload;
        this.receivedAt = Instant.now();
    }

    public UUID getId() { return id; }
    public String getGateway() { return gateway; }
    public String getEventId() { return eventId; }
    public Instant getReceivedAt() { return receivedAt; }
}
