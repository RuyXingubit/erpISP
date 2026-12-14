package com.erpisp.billing;

import java.util.UUID;

public record InvoiceCanceledEvent(
        UUID invoiceId,
        UUID contractId
) {}
