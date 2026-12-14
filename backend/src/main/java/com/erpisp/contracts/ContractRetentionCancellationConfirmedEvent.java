package com.erpisp.contracts;

import java.time.Instant;
import java.util.UUID;

public record ContractRetentionCancellationConfirmedEvent(
        UUID contractId,
        Instant cancellationRequestedAt,
        String reason
) {}
