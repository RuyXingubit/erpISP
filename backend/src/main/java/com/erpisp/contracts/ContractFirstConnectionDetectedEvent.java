package com.erpisp.contracts;

import java.time.Instant;
import java.util.UUID;

public record ContractFirstConnectionDetectedEvent(
        UUID contractId,
        String username,
        Instant connectedAt
) {}
