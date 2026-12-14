package com.erpisp.contracts;

import java.util.UUID;

public record ContractRadiusStateEvent(
        UUID contractId,
        ContractStatus status,
        String effectiveRadiusGroupCode
) {}
