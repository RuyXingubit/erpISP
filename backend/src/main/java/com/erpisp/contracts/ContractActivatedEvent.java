package com.erpisp.contracts;

import java.time.Instant;
import java.util.UUID;

public record ContractActivatedEvent(
        UUID contractId,
        Instant activatedAt
) {}
