package com.erpisp.contracts;

import java.util.UUID;

public record ContractPaymentUnblockEvent(
        UUID contractId,
        UUID settledInvoiceId
) {}
