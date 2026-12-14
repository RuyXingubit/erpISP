package com.erpisp.support;

public enum TicketRequestStage {
    PENDING_TECH_OPINION,
    PENDING_FINANCIAL,
    OPEN,
    APPROVED,
    REJECTED,
    COMPLETED,
    RETAINED,
    CANCELED_CONFIRMED;

    public boolean isTerminal() {
        return this == APPROVED
                || this == REJECTED
                || this == COMPLETED
                || this == RETAINED
                || this == CANCELED_CONFIRMED;
    }
}
