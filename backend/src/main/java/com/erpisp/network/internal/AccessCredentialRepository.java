package com.erpisp.network.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;
import java.util.UUID;

public interface AccessCredentialRepository extends JpaRepository<AccessCredential, UUID> {
    Optional<AccessCredential> findByContractId(UUID contractId);
    Optional<AccessCredential> findByUsernameIgnoreCase(String username);
    boolean existsByUsernameIgnoreCase(String username);
}
