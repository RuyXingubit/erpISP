package com.erpisp.billing;

import java.math.BigDecimal;
import java.util.UUID;

public record DiscountGrantCommandEvent(
        UUID contractId,
        UUID sourceTicketRequestId,
        DiscountType discountType,
        BigDecimal discountValue,
        String reason,
        String grantedByEmail
) {}
