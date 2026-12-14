package com.erpisp.contracts;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

public interface ContractManagementApi {

    record ContractBillingView(
            UUID contractId,
            UUID customerId,
            String customerName,
            String planCode,
            String planName,
            BigDecimal monthlyPrice,
            short billingDay,
            short daysToBlockAfterDue,
            ContractStatus status
    ) {}

    record ContractNetworkView(
            UUID contractId,
            ContractStatus status,
            String effectiveRadiusGroupCode
    ) {}

    List<ContractBillingView> listBillableContracts();

    ContractBillingView requireContractForBilling(UUID contractId);

    ContractNetworkView requireContractForNetwork(UUID contractId);

    void blockForOverdue(UUID contractId, UUID triggeringInvoiceId);

    void unblockAfterPayment(UUID contractId, UUID settledInvoiceId);
}
