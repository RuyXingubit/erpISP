package com.erpisp.support.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;
import java.util.UUID;

public interface TicketRequestRepository extends JpaRepository<TicketRequest, UUID> {
    List<TicketRequest> findAllByOrderByCreatedAtDesc();
    List<TicketRequest> findByTicketIdInOrderByCreatedAtAsc(Collection<UUID> ticketIds);
}
