package com.erpisp.customers.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface CustomerAddressRepository extends JpaRepository<CustomerAddress, UUID> {
    List<CustomerAddress> findByCustomerIdOrderByCreatedAtAsc(UUID customerId);
    List<CustomerAddress> findByCustomerIdInOrderByCreatedAtAsc(Collection<UUID> customerIds);
    Optional<CustomerAddress> findByIdAndCustomerId(UUID id, UUID customerId);
}
