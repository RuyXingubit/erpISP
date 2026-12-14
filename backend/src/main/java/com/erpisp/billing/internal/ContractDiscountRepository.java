package com.erpisp.billing.internal;

import com.erpisp.billing.DiscountStatus;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface ContractDiscountRepository extends JpaRepository<ContractDiscount, UUID> {

    Optional<ContractDiscount> findBySourceTicketRequestId(UUID sourceTicketRequestId);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT d FROM ContractDiscount d WHERE d.contractId = :contractId AND d.status = :status ORDER BY d.createdAt ASC")
    List<ContractDiscount> findByContractIdAndStatusOrderByCreatedAtAscForUpdate(
            @Param("contractId") UUID contractId,
            @Param("status") DiscountStatus status
    );

    List<ContractDiscount> findByAppliedInvoiceIdAndStatus(UUID appliedInvoiceId, DiscountStatus status);

    List<ContractDiscount> findByContractIdOrderByCreatedAtDesc(UUID contractId);

    List<ContractDiscount> findAllByOrderByCreatedAtDesc();
}
