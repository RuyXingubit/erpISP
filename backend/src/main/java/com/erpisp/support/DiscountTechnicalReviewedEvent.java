package com.erpisp.support;

import java.util.UUID;

public record DiscountTechnicalReviewedEvent(
        UUID ticketRequestId,
        UUID contractId,
        UUID networkEventId,
        String technicalOpinion
) {}
