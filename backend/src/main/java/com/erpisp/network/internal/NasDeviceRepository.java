package com.erpisp.network.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface NasDeviceRepository extends JpaRepository<NasDevice, UUID> {
    boolean existsByIpAddress(String ipAddress);
    Optional<NasDevice> findByIpAddress(String ipAddress);
    List<NasDevice> findAllByOrderByNameAsc();
}
