package com.erpisp.billing;

import java.time.LocalDate;
import java.util.UUID;

public record InvoiceOverdueDetectedEvent(
        UUID invoiceId,
        UUID contractId,
        LocalDate dueDate
) {}
