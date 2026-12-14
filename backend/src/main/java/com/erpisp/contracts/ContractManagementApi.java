package com.erpisp.contracts;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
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
            ContractStatus status,
            BillingTiming billingTiming,
            BillingCycleMode billingCycleMode,
            Instant activatedAt,
            LocalDate startDate
    ) {}

    record ContractNetworkView(
            UUID contractId,
            ContractStatus status,
            String effectiveRadiusGroupCode
    ) {}

    record ContractSupportView(
            UUID contractId,
            UUID customerId,
            String customerName,
            String planName,
            short billingDay,
            ContractStatus status,
            String installationAddressSummary,
            BigDecimal latitude,
            BigDecimal longitude
    ) {}

    List<ContractBillingView> listBillableContracts();

    List<ContractBillingView> listActiveContractsForBilling();

    List<UUID> listPendingActivationContractIds();

    ContractBillingView requireContractForBilling(UUID contractId);

    ContractNetworkView requireContractForNetwork(UUID contractId);

    ContractSupportView requireContractForSupport(UUID contractId);

    void blockForOverdue(UUID contractId, UUID triggeringInvoiceId);

    void unblockAfterPayment(UUID contractId, UUID settledInvoiceId);
}
