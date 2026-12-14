package com.erpisp.support;

import com.erpisp.shared.Department;

import java.util.UUID;

public record FinancialReviewRequestedEvent(
        UUID ticketRequestId,
        UUID ticketId,
        UUID contractId,
        Department targetDepartment,
        UUID assignedUserId,
        Short requestedBillingDay,
        String reason
) {}
