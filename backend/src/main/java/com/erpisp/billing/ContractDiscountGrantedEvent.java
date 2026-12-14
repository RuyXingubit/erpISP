package com.erpisp.billing;

import java.math.BigDecimal;
import java.util.UUID;

public record ContractDiscountGrantedEvent(
        UUID discountId,
        UUID contractId,
        DiscountType discountType,
        BigDecimal discountValue,
        String reason
) {}
