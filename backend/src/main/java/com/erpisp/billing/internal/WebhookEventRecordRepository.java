package com.erpisp.billing.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.UUID;

public interface WebhookEventRecordRepository extends JpaRepository<WebhookEventRecord, UUID> {
    boolean existsByGatewayIgnoreCaseAndEventId(String gateway, String eventId);
}
