package com.erpisp.support;

import com.erpisp.shared.Department;

import java.util.UUID;

public record CancellationRetentionRequestedEvent(
        UUID ticketRequestId,
        UUID ticketId,
        UUID contractId,
        Department targetDepartment,
        UUID assignedUserId,
        String reason
) {}
