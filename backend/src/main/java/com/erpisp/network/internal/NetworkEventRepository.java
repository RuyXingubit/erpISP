package com.erpisp.network.internal;

import com.erpisp.network.NetworkEventStatus;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.UUID;

public interface NetworkEventRepository extends JpaRepository<NetworkEvent, UUID> {
    List<NetworkEvent> findAllByOrderByStartedAtDesc();
    List<NetworkEvent> findByStatusOrderByStartedAtDesc(NetworkEventStatus status);
}
