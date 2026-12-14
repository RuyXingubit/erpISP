package com.erpisp.network.internal;

import com.erpisp.network.AuthMode;
import jakarta.persistence.*;

import java.time.Instant;
import java.util.UUID;

@Entity
@Table(name = "access_credentials", schema = "erp")
public class AccessCredential {

    @Id
    private UUID id;

    @Column(name = "contract_id", nullable = false, unique = true)
    private UUID contractId;

    @Enumerated(EnumType.STRING)
    @Column(name = "auth_mode", nullable = false, length = 10)
    private AuthMode authMode;

    @Column(nullable = false, unique = true, length = 128)
    private String username;

    @Column(name = "password_encrypted")
    private String passwordEncrypted;

    @Column(name = "static_ipv4", length = 32)
    private String staticIpv4;

    @Column(nullable = false)
    private boolean enabled = true;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected AccessCredential() {}

    public AccessCredential(UUID id, UUID contractId, AuthMode authMode, String username,
                            String passwordEncrypted, String staticIpv4, boolean enabled) {
        this.id = id;
        this.contractId = contractId;
        this.authMode = authMode;
        this.username = username.trim();
        this.passwordEncrypted = passwordEncrypted;
        this.staticIpv4 = (staticIpv4 != null && !staticIpv4.isBlank()) ? staticIpv4.trim() : null;
        this.enabled = enabled;
        this.createdAt = Instant.now();
    }

    public UUID getId() { return id; }
    public UUID getContractId() { return contractId; }
    public AuthMode getAuthMode() { return authMode; }
    public String getUsername() { return username; }
    public String getPasswordEncrypted() { return passwordEncrypted; }
    public String getStaticIpv4() { return staticIpv4; }
    public boolean isEnabled() { return enabled; }
    public Instant getCreatedAt() { return createdAt; }

    public void update(AuthMode authMode, String username, String passwordEncrypted,
                       String staticIpv4, boolean enabled) {
        this.authMode = authMode;
        this.username = username.trim();
        this.passwordEncrypted = passwordEncrypted;
        this.staticIpv4 = (staticIpv4 != null && !staticIpv4.isBlank()) ? staticIpv4.trim() : null;
        this.enabled = enabled;
    }
}
