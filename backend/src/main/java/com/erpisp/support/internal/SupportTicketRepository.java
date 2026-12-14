package com.erpisp.support.internal;

import com.erpisp.support.TicketStatus;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.UUID;

public interface SupportTicketRepository extends JpaRepository<SupportTicket, UUID> {
    List<SupportTicket> findAllByOrderByCreatedAtDesc();
    List<SupportTicket> findByContractIdOrderByCreatedAtDesc(UUID contractId);
    List<SupportTicket> findByStatusOrderByCreatedAtDesc(TicketStatus status);
}
