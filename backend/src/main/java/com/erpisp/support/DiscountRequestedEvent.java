package com.erpisp.support;

import com.erpisp.shared.Department;

import java.util.UUID;

public record DiscountRequestedEvent(
        UUID ticketRequestId,
        UUID ticketId,
        UUID contractId,
        UUID customerId,
        Department targetDepartment,
        UUID assignedUserId,
        String reason
) {}
