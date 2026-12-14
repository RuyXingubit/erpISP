package com.erpisp.contracts;

import java.util.UUID;

public record ContractCutoffReachedEvent(
        UUID contractId,
        UUID triggeringInvoiceId
) {}
