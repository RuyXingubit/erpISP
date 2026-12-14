package com.erpisp.network.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface AccessCredentialRepository extends JpaRepository<AccessCredential, UUID> {
    Optional<AccessCredential> findByContractId(UUID contractId);
    List<AccessCredential> findByContractIdInAndEnabledTrue(Collection<UUID> contractIds);
    Optional<AccessCredential> findByUsernameIgnoreCase(String username);
    boolean existsByUsernameIgnoreCase(String username);
}
