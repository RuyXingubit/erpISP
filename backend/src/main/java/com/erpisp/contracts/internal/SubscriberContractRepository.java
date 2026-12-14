package com.erpisp.contracts.internal;

import com.erpisp.contracts.ContractStatus;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

public interface SubscriberContractRepository extends JpaRepository<SubscriberContract, UUID> {
    List<SubscriberContract> findAllByOrderByCreatedAtDesc();
    List<SubscriberContract> findByCustomerIdOrderByCreatedAtDesc(UUID customerId);
    List<SubscriberContract> findByStatusOrderByCreatedAtDesc(ContractStatus status);
    List<SubscriberContract> findByStatusIn(Collection<ContractStatus> statuses);
}
