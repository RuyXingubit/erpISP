package com.erpisp.contracts.internal;

import com.erpisp.contracts.ContractStatus;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

public interface SubscriberContractRepository extends JpaRepository<SubscriberContract, UUID> {
    List<SubscriberContract> findAllByOrderByCreatedAtDesc();
    List<SubscriberContract> findByCustomerIdOrderByCreatedAtDesc(UUID customerId);
    List<SubscriberContract> findByStatusOrderByCreatedAtDesc(ContractStatus status);
    List<SubscriberContract> findByStatusIn(Collection<ContractStatus> statuses);
    List<SubscriberContract> findByStatusAndActivatedAtIsNotNull(ContractStatus status);

    @Query("SELECT c.id FROM SubscriberContract c WHERE c.status = :status")
    List<UUID> findIdsByStatus(@Param("status") ContractStatus status);
}
