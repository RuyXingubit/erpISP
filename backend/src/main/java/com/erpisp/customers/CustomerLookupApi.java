package com.erpisp.customers;

import java.math.BigDecimal;
import java.util.Optional;
import java.util.UUID;

public interface CustomerLookupApi {

    record CustomerSummary(UUID id, String personType, String document, String name, String phone, boolean active) {}

    record AddressSummary(
            UUID id,
            UUID customerId,
            String label,
            String formattedAddress,
            BigDecimal latitude,
            BigDecimal longitude
    ) {}

    CustomerSummary requireActiveCustomer(UUID customerId);

    Optional<CustomerSummary> findCustomer(UUID customerId);

    AddressSummary requireAddressBelongingToCustomer(UUID addressId, UUID customerId);
}
