package com.erpisp.billing;

import java.util.UUID;

public record InvoicePaidEvent(
        UUID invoiceId,
        UUID contractId
) {}
