package com.erpisp.billing.internal;

import com.erpisp.billing.InvoiceStatus;
import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface InvoiceRepository extends JpaRepository<Invoice, UUID> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT i FROM Invoice i WHERE i.id = :id")
    Optional<Invoice> findByIdForUpdate(@Param("id") UUID id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("SELECT i FROM Invoice i WHERE i.externalGateway = :gateway AND i.externalChargeId = :chargeId")
    Optional<Invoice> findByGatewayChargeForUpdate(@Param("gateway") String gateway, @Param("chargeId") String chargeId);

    List<Invoice> findAllByOrderByDueDateDesc();

    List<Invoice> findByContractIdOrderByDueDateDesc(UUID contractId);

    List<Invoice> findByStatusOrderByDueDateAsc(InvoiceStatus status);

    List<Invoice> findByStatusIn(Collection<InvoiceStatus> statuses);

    List<Invoice> findByStatusAndDueDateBefore(InvoiceStatus status, LocalDate date);

    List<Invoice> findByContractIdAndStatusIn(UUID contractId, Collection<InvoiceStatus> statuses);

    @Query("""
            SELECT COUNT(i) > 0 FROM Invoice i
            WHERE i.contractId = :contractId
              AND i.status <> 'CANCELED'
              AND i.dueDate BETWEEN :monthStart AND :monthEnd
            """)
    boolean existsActiveInvoiceInPeriod(@Param("contractId") UUID contractId,
                                        @Param("monthStart") LocalDate monthStart,
                                        @Param("monthEnd") LocalDate monthEnd);
}
