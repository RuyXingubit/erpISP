package com.erpisp.contracts;

import java.util.UUID;

public record ContractBillingDayChangeApprovedEvent(
        UUID contractId,
        short newBillingDay,
        String reason
) {}
