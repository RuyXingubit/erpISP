package com.erpisp.network;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

public interface NetworkEventLookupApi {

    record NetworkEventSummary(
            UUID id,
            String title,
            String affectedTarget,
            NetworkEventStatus status,
            Instant startedAt,
            Instant resolvedAt
    ) {}

    Optional<NetworkEventSummary> findEvent(UUID id);
}
