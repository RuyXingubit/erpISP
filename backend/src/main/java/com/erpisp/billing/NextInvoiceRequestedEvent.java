package com.erpisp.billing;

import java.util.UUID;

public record NextInvoiceRequestedEvent(
        UUID contractId,
        String triggerSource
) {}
